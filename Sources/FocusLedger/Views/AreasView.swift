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

// MARK: - Main Areas View
struct AreasView: View {
    @EnvironmentObject private var model: AppModel
    @State private var newName = ""
    @State private var selectedColor = AreaPalette.colors[0]
    @State private var areaToDelete: FocusArea? = nil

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

    private var allFocusedSeconds: TimeInterval {
        model.sessions.reduce(0) { $0 + $1.focusedSeconds }
    }

    private struct AreaStatItem {
        let area: FocusArea
        let totalSeconds: TimeInterval
        let count: Int
        let share: Double
    }

    private var areaStatsList: [AreaStatItem] {
        let totalAll = allFocusedSeconds
        return model.areas.map { area in
            let sessions = model.sessions.filter { $0.areaID == area.id }
            let total = sessions.reduce(0) { $0 + $1.focusedSeconds }
            let count = sessions.count
            let share = totalAll > 0 ? (total / totalAll) : 0.0
            return AreaStatItem(
                area: area,
                totalSeconds: total,
                count: count,
                share: share
            )
        }.sorted {
            if $0.totalSeconds != $1.totalSeconds {
                return $0.totalSeconds > $1.totalSeconds
            }
            return $0.area.createdAt < $1.area.createdAt
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                // MARK: 1. 主板块：现有领域与新建
                currentAreasSection

                // MARK: 2. 次级板块：投入数据分析（精简展示）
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
                Text("确定要删除“\(area.name)”吗？\n该领域的历史专注记录（共 \(count) 次，累计 \(durText)）仍将被安全保留在统计中。")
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

    // MARK: - Section 2: 投入数据分析 (次级板块，精简展示)
    private var statisticsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("投入数据概览")
                    .font(.system(.title3, design: .rounded, weight: .bold))

                Text("历史专注分布")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Spacer()

                if allFocusedSeconds > 0 {
                    Text("全历史累计 \(DurationText.readable(allFocusedSeconds)) · 共 \(model.sessions.count) 轮")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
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
                            .frame(minWidth: 120, alignment: .leading)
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
                    ForEach(Array(areaStatsList.enumerated()), id: \.element.area.id) { index, stats in
                        HStack(spacing: 12) {
                            // 领域名称与颜色
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(Color(hex: stats.area.colorHex))
                                    .frame(width: 10, height: 10)
                                Text(stats.area.name)
                                    .font(.system(.subheadline, design: .rounded, weight: .medium))
                                    .lineLimit(1)
                            }
                            .frame(minWidth: 120, alignment: .leading)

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
                                            .fill(Color(hex: stats.area.colorHex))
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

                        if index < areaStatsList.count - 1 {
                            Divider()
                                .padding(.leading, 16)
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
