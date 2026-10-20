import FocusLedgerCore
import SwiftUI

private let heatmapFullDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "yyyy年M月d日 · EEEE"
    return formatter
}()

/// GitHub 风格的自然年（1月至12月）工作时间热力图组件（按 0h, 0–4h, 4–7h, 7h+ 分级）
struct HeatmapCardView<DateControls: View>: View {
    private let dateControls: DateControls

    init(@ViewBuilder dateControls: () -> DateControls) {
        self.dateControls = dateControls()
    }

    @EnvironmentObject private var model: AppModel
    @State private var hoveredDay: HeatmapDay? = nil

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

    private struct MonthlyCacheKey: Hashable {
        let selectedDay: Date
        let today: Date
        let calendar: Calendar
    }

    private var monthlyWork: MonthlyWorkSummary {
        let calendar = Calendar.current
        let now = Date()
        let day = FocusStatistics.ledgerDay(of: now, dayStartHour: model.dayStartHour, calendar: calendar)
        return model.cachedStatistics(for: MonthlyCacheKey(selectedDay: calendar.startOfDay(for: model.statisticsDate), today: day, calendar: calendar)) {
            FocusStatistics.currentMonthWorkSummary(
                from: model.sessions, dayStartHour: model.dayStartHour,
                containingLedgerDay: model.statisticsDate, today: now, calendar: calendar
            )
        }
    }

    private struct WeeklyCacheKey: Hashable {
        let selectedDay: Date
        let today: Date
        let calendar: Calendar
    }

    private var weeklyWork: WeeklyWorkSummary {
        let calendar = Calendar.current
        let now = Date()
        let day = FocusStatistics.ledgerDay(of: now, dayStartHour: model.dayStartHour, calendar: calendar)
        return model.cachedStatistics(for: WeeklyCacheKey(selectedDay: calendar.startOfDay(for: model.statisticsDate), today: day, calendar: calendar)) {
            FocusStatistics.currentWeekWorkSummary(
                from: model.sessions, dayStartHour: model.dayStartHour,
                containingLedgerDay: model.statisticsDate, today: now, calendar: calendar
            )
        }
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
        let month = monthlyWork
        let week = weeklyWork
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let selectedDate = calendar.startOfDay(for: model.statisticsDate)

        VStack(alignment: .leading, spacing: 16) {
            // MARK: - Header (只保留整年，去除多余切换)
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Label("全年热力图", systemImage: "square.grid.3x3.fill")
                            .font(LedgerPageStyle.sectionTitle)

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

                }

                Spacer()


            }

            dateControls

            VStack(alignment: .leading, spacing: 16) {
                // MARK: - Quick Streak Summary Badges
                FlowLayout(spacing: 12) {
                    summaryPill(
                        icon: "trophy.fill",
                        color: .yellow,
                        title: "最长连续",
                        value: "\(data.longestStreak) 天"
                    )
                    summaryPill(
                        icon: "calendar",
                        color: .blue,
                        title: "当周工作天数",
                        value: "\(week.workingDays)/\(week.elapsedDays) 天"
                    )
                    .help("所选日期所在周：工作时间大于 0 的天数 / 截至今天已过天数（周一至周日）")
                    summaryPill(
                        icon: "clock.arrow.circlepath",
                        color: .cyan,
                        title: "当周日均工作时间",
                        value: week.averageDailyWorkSeconds == 0 ? "0 分钟" : DurationText.readable(week.averageDailyWorkSeconds)
                    )
                    .help("当周总工作时间 ÷ 当周工作时间大于 0 的 \(week.workingDays) 天")
                    summaryPill(
                        icon: "calendar",
                        color: .purple,
                        title: "当月工作天数",
                        value: "\(month.workingDays)/\(month.elapsedDays) 天"
                    )
                    .help("所选日期所在月：工作时间大于 0 的天数 / 截至今天已过总天数")
                    summaryPill(
                        icon: "clock.arrow.circlepath",
                        color: .teal,
                        title: "当月日均工作时间",
                        value: month.averageDailyWorkSeconds == 0 ? "0 分钟" : DurationText.readable(month.averageDailyWorkSeconds)
                    )
                    .help("当月总工作时间 ÷ 当月工作时间大于 0 的 \(month.workingDays) 天")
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
                                            .fixedSize(horizontal: true, vertical: false)
                                            .frame(width: 12, height: 14, alignment: .leading)
                                    } else {
                                        Color.clear.frame(width: 12, height: 14)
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
                                .frame(width: 12, alignment: .leading)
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
                            } else if inspector.totalWorkSeconds > 0 {
                                Text("工作时间 \(DurationText.readable(inspector.totalWorkSeconds))")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(Color.brand)
                                Text("(\(levelLabel(for: inspector.level)) · \(inspector.sessionCount) 轮)")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("当日无工作记录 (0h)")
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

                    // Legend matching 0h, 0–4h, 4–7h, 7h+
                    HStack(spacing: 7) {
                        Text("分级：")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)

                        legendTile(level: 0, label: "0h", helpText: "0h: 未记录工作时间")
                        legendTile(level: 1, label: "0-4h", helpText: "工作时间大于 0、不足 4 小时")
                        legendTile(level: 2, label: "4-7h", helpText: "工作时间满 4 小时、不足 7 小时")
                        legendTile(level: 3, label: "7h+", helpText: "工作时间满 7 小时")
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
            return Color.brand.opacity(0.5)
        case 3:
            return Color.brand
        default:
            return Color.brand
        }
    }

    private func levelLabel(for level: Int) -> String {
        switch level {
        case 0: return "0h"
        case 1: return "0-4h"
        case 2: return "4-7h"
        case 3: return "7h+"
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
        heatmapFullDateFormatter.string(from: date)
    }

    private func tooltipText(for day: HeatmapDay) -> String {
        if day.isFuture { return "未来日期" }
        let dateStr = formattedFullDate(day.date)
        if day.totalWorkSeconds > 0 {
            return "\(dateStr)\n工作时间：\(DurationText.readable(day.totalWorkSeconds)) (\(levelLabel(for: day.level)) · \(day.sessionCount) 轮)\n点击切换查看当日统计"
        } else {
            return "\(dateStr)\n暂无工作记录 (0h)\n点击切换查看当日统计"
        }
    }
}
