import Charts
import FocusLedgerCore
import SwiftUI

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isSessionsExpanded = false

    private var summaries: [AreaSummary] {
        model.dailySummaries(on: model.statisticsDate)
    }

    private var sessions: [FocusSession] {
        model.dailySessions(on: model.statisticsDate)
    }

    private var totalSeconds: TimeInterval {
        model.dailyTotal(on: model.statisticsDate)
    }

    private var hourlyBuckets: [HourBucket] {
        model.hourlyTotals(on: model.statisticsDate)
    }

    /// Ticks every three hours starting at the boundary hour itself, so the
    /// axis states the day's real span (e.g. 4点 → 次日 1点) instead of
    /// midnight-anchored marks.
    private var hourlyTickDates: [Date] {
        stride(from: 0, to: hourlyBuckets.count, by: 3).map { hourlyBuckets[$0].startsAt }
    }

    private var dayRangeText: String {
        let window = model.ledgerInterval(for: model.statisticsDate)
        let start = Self.rangeFormatter.string(from: window.start)
        let end = Self.rangeFormatter.string(from: window.end)
        return "\(start) — \(end)"
    }

    /// Shows the date too when the session ran past midnight, so a 01:30 record
    /// listed under the previous day does not read as a mistake.
    private func timeText(for session: FocusSession) -> String {
        let sameCalendarDay = Calendar.current.isDate(
            session.startedAt,
            inSameDayAs: model.statisticsDate
        )
        return session.startedAt.formatted(
            date: sameCalendarDay ? .omitted : .abbreviated,
            time: .shortened
        )
    }

    private static let rangeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter
    }()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("每日统计").font(.largeTitle.bold())
                        Text("本日范围：\(dayRangeText)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 10) {
                        DatePicker(
                            "日期",
                            selection: $model.statisticsDate,
                            displayedComponents: .date
                        )
                        .labelsHidden()
                        DayBoundaryPicker()
                    }
                }

                TotalCard(seconds: totalSeconds)

                if summaries.isEmpty {
                    ContentUnavailableView(
                        "这一天还没有专注记录",
                        systemImage: "chart.bar.xaxis",
                        description: Text("完成或提前结束一轮专注后，记录会显示在这里。")
                    )
                    .frame(minHeight: 260)
                } else {
                    areaShareSection
                    hourlySection
                    sessionsSection
                }
            }
            .padding(32)
        }
        .navigationTitle("每日统计")
        .onAppear {
            // The app may run for days; the stats page always opens on today.
            model.statisticsDate = Date()
        }
    }

    private var areaShareSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("领域占比").font(.title2.bold())
            HStack(spacing: 28) {
                ZStack {
                    Chart(summaries) { summary in
                        SectorMark(
                            angle: .value("专注时长", summary.focusedSeconds),
                            innerRadius: .ratio(0.62),
                            angularInset: 1.5
                        )
                        .foregroundStyle(Color(hex: summary.colorHex))
                        .cornerRadius(4)
                    }
                    .frame(width: 188, height: 188)
                    VStack(spacing: 3) {
                        Text(DurationText.readable(totalSeconds))
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.center)
                        Text("全天专注")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(summaries) { summary in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(hex: summary.colorHex))
                                .frame(width: 9, height: 9)
                            Text(summary.areaName)
                            Spacer()
                            Text(DurationText.readable(summary.focusedSeconds))
                                .foregroundStyle(.secondary)
                            Text("\(sharePercent(of: summary))%")
                                .monospacedDigit()
                                .frame(minWidth: 38, alignment: .trailing)
                        }
                        .font(.callout)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .hoverLift()
        }
    }

    private var hourlySection: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("时间段分布").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Chart(hourlyBuckets) { bucket in
                    BarMark(
                        x: .value("时间", bucket.startsAt, unit: .hour),
                        y: .value("专注时长", bucket.focusedSeconds / 60)
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [.brandBright, .brand],
                        startPoint: .leading,
                        endPoint: .trailing
                    ))
                    .cornerRadius(3)
                }
                .chartXAxis {
                    AxisMarks(values: hourlyTickDates) { _ in
                        AxisGridLine().foregroundStyle(.quaternary)
                        AxisValueLabel(format: HourLabelFormatStyle())
                    }
                }
                .chartYAxisLabel("分钟")
                .frame(height: 190)
                Text("按每轮专注的开始时刻归入对应小时")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .hoverLift()
        }
    }

    private var sessionsSection: some View {
        DisclosureGroup(isExpanded: $isSessionsExpanded) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(sessions) { session in
                    sessionRow(session)
                        .padding(.vertical, 5)
                    Divider()
                }
            }
            .padding(.top, 12)
        } label: {
            HStack(spacing: 8) {
                Text("专注记录").font(.title2.bold())
                Text("\(sessions.count) 轮")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .hoverLift()
    }

    private func sessionRow(_ session: FocusSession) -> some View {
        HStack(spacing: 12) {
            Circle()
                .fill(Color(hex: session.areaColorHex))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 3) {
                Text(session.areaName).fontWeight(.medium)
                Text(timeText(for: session))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if !session.completed {
                Text("提前结束")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(DurationText.readable(session.focusedSeconds))
                .monospacedDigit()
        }
    }

    private func sharePercent(of summary: AreaSummary) -> Int {
        guard totalSeconds > 0 else { return 0 }
        return Int((summary.focusedSeconds / totalSeconds * 100).rounded())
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

private struct DayBoundaryPicker: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 6) {
            Text("每天从")
            Picker("统计日分界", selection: $model.dayStartHour) {
                ForEach(0..<24, id: \.self) { hour in
                    Text(String(format: "%02d:00", hour)).tag(hour)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            Text("起算")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .help("跨过凌晨的专注会按这个分界计入前一天")
    }
}

private struct TotalCard: View {
    let seconds: TimeInterval

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("总专注时间")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.8))
                Text(DurationText.readable(seconds))
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            Spacer()
            Image(systemName: "clock.fill")
                .font(.system(size: 30))
                .foregroundStyle(.white)
                .padding(16)
                .background(.white.opacity(0.16), in: Circle())
        }
        .padding(24)
        .background(
            LinearGradient(
                colors: [Color.brandDeep, Color.brand],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 16)
        )
        .shadow(color: Color.brandDeep.opacity(0.35), radius: 10, y: 4)
    }
}
