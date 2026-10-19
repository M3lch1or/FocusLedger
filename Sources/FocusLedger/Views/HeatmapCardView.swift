import FocusLedgerCore
import SwiftUI

/// GitHub 风格的自然年（1月至12月）专注打卡热力图组件（按 0h, 2h, 4h, 6h, 8h 分级）
struct HeatmapCardView: View {
    @EnvironmentObject private var model: AppModel
    @State private var hoveredDay: HeatmapDay? = nil

    private static let fullDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "yyyy年M月d日 · EEEE"
        return formatter
    }()

    private var currentYear: Int {
        Calendar.current.component(.year, from: model.statisticsDate)
    }

    private var heatmapData: HeatmapData {
        let calendar = Calendar.current
        let today = Date()
        let key = HeatmapCacheKey(
            year: currentYear,
            today: FocusStatistics.ledgerDay(of: today, dayStartHour: model.dayStartHour, calendar: calendar),
            calendar: calendar
        )
        return model.cachedStatistics(for: key) {
            FocusStatistics.calendarYearHeatmapData(
                from: model.sessions,
                year: currentYear,
                dayStartHour: model.dayStartHour,
                today: today,
                calendar: calendar
            )
        }
    }

    private struct HeatmapCacheKey: Hashable {
        let year: Int
        let today: Date
        let calendar: Calendar
    }

    private func activeInspectorDay(in data: HeatmapData, selectedDate: Date) -> HeatmapDay? {
        if let hovered = hoveredDay {
            return hovered
        }
        for week in data.weeks {
            if let found = week.days.first(where: { !$0.isOutOfYear && $0.date == selectedDate }) {
                return found
            }
        }
        return nil
    }

    var body: some View {
        let data = heatmapData
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let selectedDate = calendar.startOfDay(for: model.statisticsDate)

        VStack(alignment: .leading, spacing: 16) {
            // MARK: - Header (只保留整年，去除多余切换)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Label("\(String(currentYear)) 年度专注打卡热力图", systemImage: "square.grid.3x3.fill")
                            .font(.title2.bold())

                        if data.currentStreak > 0 {
                            HStack(spacing: 4) {
                                Image(systemName: "flame.fill")
                                    .foregroundStyle(.orange)
                                    .font(.caption.weight(.bold))
                                Text("连续 \(data.currentStreak) 天")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.orange)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.orange.opacity(0.12), in: Capsule())
                        }
                    }

                    Text("覆盖 1 月 1 日至 12 月 31 日全景 · 分级按 0h、2h、4h、6h、8h 递进 · 点击方格联动查看")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Year Badge
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.brand)
                    Text("\(String(currentYear)) 全年")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(Color.primary.opacity(0.04), in: Capsule())
            }

            // MARK: - Quick Streak Summary Badges
            HStack(spacing: 12) {
                summaryPill(
                    icon: "flame.fill",
                    color: .orange,
                    title: "当前连续",
                    value: "\(data.currentStreak) 天"
                )
                summaryPill(
                    icon: "trophy.fill",
                    color: .yellow,
                    title: "最长连续",
                    value: "\(data.longestStreak) 天"
                )
                summaryPill(
                    icon: "calendar.badge.checkmark",
                    color: Color.brand,
                    title: "年度打卡率",
                    value: "\(data.completionRatePercent)% (\(data.activeDays)/\(data.totalDays) 天)"
                )
                summaryPill(
                    icon: "clock.fill",
                    color: .indigo,
                    title: "年度总专注",
                    value: DurationText.readable(data.totalFocusSeconds)
                )
                Spacer()
            }

            // MARK: - Heatmap Grid (Jan 1 to Dec 31)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 4) {
                        // Weekday Labels Column (Mon, Wed, Fri, Sun)
                        VStack(alignment: .trailing, spacing: 3.5) {
                            // Spacer matching month label row
                            Color.clear.frame(height: 14)

                            Group {
                                Text("一").frame(height: 12)
                                Color.clear.frame(height: 12)
                                Text("三").frame(height: 12)
                                Color.clear.frame(height: 12)
                                Text("五").frame(height: 12)
                                Color.clear.frame(height: 12)
                                Text("日").frame(height: 12)
                            }
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(.secondary)
                        }
                        .padding(.trailing, 2)

                        // Weeks Columns (All 52/53 weeks of the year)
                        ForEach(data.weeks) { week in
                            let containsToday = week.days.contains { $0.date == today }
                            VStack(alignment: .leading, spacing: 3.5) {
                                // Month Header Label
                                if let month = week.monthLabel {
                                    Text(month)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(.primary.opacity(0.85))
                                        .frame(height: 14, alignment: .leading)
                                } else {
                                    Color.clear.frame(height: 14)
                                }

                                // 7 Days in Week
                                ForEach(week.days) { day in
                                    tileView(
                                        for: day,
                                        isSelected: day.date == selectedDate,
                                        isToday: day.date == today
                                    )
                                }
                            }
                            .id(containsToday ? "todayWeek" : "week-\(week.id)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .onAppear {
                    proxy.scrollTo("todayWeek", anchor: .center)
                }
            }

            // MARK: - Interactive Inspection Bar & Legend
            HStack(alignment: .center) {
                // Inspection Detail Strip
                if let inspector = activeInspectorDay(in: data, selectedDate: selectedDate) {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.tap.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color.brand)

                        Text(formattedFullDate(inspector.date))
                            .font(.callout.weight(.medium))

                        Text("·")
                            .foregroundStyle(.secondary)

                        if inspector.isFuture {
                            Text("未来日期")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else if inspector.totalFocusSeconds > 0 {
                            Text("专注投入 \(DurationText.readable(inspector.totalFocusSeconds))")
                                .font(.callout.weight(.semibold))
                                .foregroundStyle(Color.brand)
                            Text("(\(levelLabel(for: inspector.level)) · \(inspector.sessionCount) 轮)")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("当日无专注投入 (0h)")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }

                        if inspector.date == selectedDate {
                            Text("正在查看此日统计")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.brand)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.brand.opacity(0.12), in: Capsule())
                        } else if !inspector.isFuture {
                            Text("点击切换查看")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .transition(.opacity)
                } else {
                    Text("鼠标悬停或点击方格可查看当日详情并切换统计")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                // Legend matching 0h, 2h, 4h, 6h, 8h
                HStack(spacing: 7) {
                    Text("分级：")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)

                    legendTile(level: 0, label: "0h", helpText: "0h: 未记录专注")
                    legendTile(level: 1, label: "2h", helpText: "2h 档: 2小时以内")
                    legendTile(level: 2, label: "4h", helpText: "4h 档: 2 ~ 4小时")
                    legendTile(level: 3, label: "6h", helpText: "6h 档: 4 ~ 6小时")
                    legendTile(level: 4, label: "8h", helpText: "8h 档: 6 ~ 8小时")
                    legendTile(level: 5, label: "8h+", helpText: "8h+ 档: 8小时及以上")
                }
            }
            .padding(.top, 4)
        }
        .padding(22)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        )
        .hoverLift()
    }

    // MARK: - Tile Component
    @ViewBuilder
    private func tileView(for day: HeatmapDay, isSelected: Bool, isToday: Bool) -> some View {
        if day.isOutOfYear {
            Color.clear
                .frame(width: 12, height: 12)
        } else {
            ZStack {
                RoundedRectangle(cornerRadius: 2.5)
                    .fill(fillColor(for: day))
                    .frame(width: 12, height: 12)

                // Today indicator dot
                if isToday {
                    Circle()
                        .fill(day.level >= 2 ? Color.white : Color.brand)
                        .frame(width: 3, height: 3)
                }

                // Selection Ring
                if isSelected {
                    RoundedRectangle(cornerRadius: 2.5)
                        .strokeBorder(Color.primary, lineWidth: 1.6)
                        .frame(width: 12, height: 12)
                        .shadow(color: Color.primary.opacity(0.35), radius: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                guard !day.isFuture else { return }
                withAnimation(.snappy(duration: 0.25)) {
                    model.statisticsDate = day.date
                }
            }
            .onHover { isHovered in
                hoveredDay = isHovered ? day : nil
            }
            .help(tooltipText(for: day))
        }
    }

    private func legendTile(level: Int, label: String, helpText: String) -> some View {
        HStack(spacing: 3) {
            RoundedRectangle(cornerRadius: 2)
                .fill(levelColor(level: level))
                .frame(width: 9, height: 9)
            Text(label)
                .font(.system(size: 9.5, weight: .medium, design: .rounded))
                .foregroundStyle(.secondary)
        }
        .help(helpText)
    }

    // MARK: - Helpers & Color Logic
    private func fillColor(for day: HeatmapDay) -> Color {
        if day.isFuture {
            return Color.primary.opacity(0.02)
        }
        return levelColor(level: day.level)
    }

    private func levelColor(level: Int) -> Color {
        switch level {
        case 0:
            return Color.primary.opacity(0.06)
        case 1:
            return Color.brand.opacity(0.22)
        case 2:
            return Color.brand.opacity(0.42)
        case 3:
            return Color.brand.opacity(0.62)
        case 4:
            return Color.brand.opacity(0.82)
        case 5:
            return Color.brand
        default:
            return Color.brand
        }
    }

    private func levelLabel(for level: Int) -> String {
        switch level {
        case 0: return "0h"
        case 1: return "< 2h"
        case 2: return "2 ~ 4h"
        case 3: return "4 ~ 6h"
        case 4: return "6 ~ 8h"
        case 5: return "≥ 8h"
        default: return ""
        }
    }

    private func summaryPill(icon: String, color: Color, title: String, value: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.bold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private func formattedFullDate(_ date: Date) -> String {
        Self.fullDateFormatter.string(from: date)
    }

    private func tooltipText(for day: HeatmapDay) -> String {
        if day.isFuture { return "未来日期" }
        let dateStr = formattedFullDate(day.date)
        if day.totalFocusSeconds > 0 {
            return "\(dateStr)\n专注投入：\(DurationText.readable(day.totalFocusSeconds)) (\(levelLabel(for: day.level)) · \(day.sessionCount) 轮)\n点击切换查看当日统计"
        } else {
            return "\(dateStr)\n暂无专注记录 (0h)\n点击切换查看当日统计"
        }
    }
}
