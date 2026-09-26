import Charts
import FocusLedgerCore
import SwiftUI

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var isSessionsExpanded = false

    /// Everything the page shows, derived from one filter pass over the
    /// session history per body evaluation.
    private var dayStats: DayStats {
        let daily = FocusStatistics.sessions(
            on: model.statisticsDate,
            from: model.sessions,
            dayStartHour: model.dayStartHour
        )
        return DayStats(
            sessions: daily,
            summaries: FocusStatistics.workSummaries(fromDaySessions: daily),
            focusSeconds: FocusStatistics.total(fromDaySessions: daily),
            restSeconds: FocusStatistics.restTotal(fromDaySessions: daily),
            workSeconds: FocusStatistics.workTotal(fromDaySessions: daily),
            hourlyBuckets: FocusStatistics.hourlyTotals(
                fromDaySessions: daily,
                on: model.statisticsDate,
                dayStartHour: model.dayStartHour
            ),
            minuteBlocks: FocusStatistics.workMinuteBlocks(
                fromDaySessions: daily,
                on: model.statisticsDate,
                dayStartHour: model.dayStartHour
            )
        )
    }

    private struct DayStats {
        let sessions: [FocusSession]
        let summaries: [WorkCategorySummary]
        let focusSeconds: TimeInterval
        let restSeconds: TimeInterval
        let workSeconds: TimeInterval
        let hourlyBuckets: [HourBucket]
        let minuteBlocks: [WorkMinuteBlock]
    }

    /// Ticks every three hours starting at the boundary hour itself, so the
    /// axis states the day's real span (e.g. 4点 → 次日 1点) instead of
    /// midnight-anchored marks.
    private func hourlyTickDates(of buckets: [HourBucket]) -> [Date] {
        stride(from: 0, to: buckets.count, by: 3).map { buckets[$0].startsAt }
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
        let stats = dayStats
        return ScrollViewReader { scrollProxy in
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

                    TotalCard(
                        workSeconds: stats.workSeconds,
                        focusSeconds: stats.focusSeconds,
                        restSeconds: stats.restSeconds
                    )

                    if stats.summaries.isEmpty {
                        ContentUnavailableView(
                            "这一天还没有专注记录",
                            systemImage: "chart.bar.xaxis",
                            description: Text("完成或提前结束一轮专注后，记录会显示在这里。")
                        )
                        .frame(minHeight: 260)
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
        .navigationTitle("每日统计")
        .onAppear {
            // The page opens on the current ledger day, which may be yesterday
            // before the configured day boundary.
            model.statisticsDate = FocusStatistics.ledgerDay(
                of: Date(), dayStartHour: model.dayStartHour
            )
        }
    }

    private func areaShareSection(_ stats: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("领域占比").font(.title2.bold())
            HStack(spacing: 28) {
                ZStack {
                    Chart(stats.summaries) { summary in
                        SectorMark(
                            angle: .value("工作时长", summary.seconds),
                            innerRadius: .ratio(0.62),
                            angularInset: 1.5
                        )
                        .foregroundStyle(Color(hex: summary.colorHex))
                        .cornerRadius(4)
                    }
                    .frame(width: 188, height: 188)
                    VStack(spacing: 3) {
                        Text(DurationText.readable(stats.workSeconds))
                            .font(.subheadline.weight(.semibold))
                            .multilineTextAlignment(.center)
                        Text("工作周期")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 8)
                }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(stats.summaries) { summary in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(Color(hex: summary.colorHex))
                                .frame(width: 9, height: 9)
                            Text(summary.name)
                            Spacer()
                            Text(DurationText.readable(summary.seconds))
                                .foregroundStyle(.secondary)
                            Text("\(sharePercent(of: summary, total: stats.workSeconds))%")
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

    private func hourlySection(_ stats: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("工作时间段分布").font(.title2.bold())
            VStack(alignment: .leading, spacing: 8) {
                Chart {
                    ForEach(stats.hourlyBuckets) { bucket in
                        RectangleMark(
                            xStart: .value("小时开始", bucket.startsAt.addingTimeInterval(90)),
                            xEnd: .value("小时结束", bucket.startsAt.addingTimeInterval(3510)),
                            yStart: .value("分钟开始", 0),
                            yEnd: .value("分钟结束", 60)
                        )
                        .foregroundStyle(Color.primary.opacity(0.045))
                        .cornerRadius(2)
                    }
                    ForEach(stats.minuteBlocks) { block in
                        RectangleMark(
                            xStart: .value("小时开始", block.hourStart.addingTimeInterval(90)),
                            xEnd: .value("小时结束", block.hourEnd.addingTimeInterval(-90)),
                            yStart: .value("分钟开始", block.minuteStart),
                            yEnd: .value("分钟结束", block.minuteEnd)
                        )
                        .foregroundStyle(Color(hex: block.colorHex).opacity(0.74))
                        .cornerRadius(2)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: hourlyTickDates(of: stats.hourlyBuckets)) { _ in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.10))
                        AxisValueLabel(format: HourLabelFormatStyle())
                    }
                }
                .chartYAxisLabel("分钟")
                .chartYAxis {
                    AxisMarks(values: [0, 15, 30, 45, 60]) { _ in
                        AxisGridLine().foregroundStyle(Color.secondary.opacity(0.12))
                        AxisValueLabel()
                    }
                }
                .chartYScale(domain: 0...60)
                .chartXScale(domain: model.ledgerInterval(for: model.statisticsDate).start...model.ledgerInterval(for: model.statisticsDate).end)
                .frame(height: 240)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 8)], alignment: .leading, spacing: 6) {
                    ForEach(stats.summaries) { summary in
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: summary.colorHex)).frame(width: 8, height: 8)
                            Text(summary.name).lineLimit(1)
                        }
                        .font(.caption)
                    }
                }
                Text("每列是一小时，色块的高度和位置对应这小时内的实际分钟")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(20)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            .hoverLift()
        }
    }

    private func sessionsSection(_ stats: DayStats) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                isSessionsExpanded.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "chevron.right")
                        .font(.subheadline.weight(.semibold))
                        .rotationEffect(.degrees(isSessionsExpanded ? 90 : 0))
                    Text("专注记录").font(.title2.bold())
                    Text("\(stats.sessions.count) 轮")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(isSessionsExpanded ? "已展开" : "已收起")

            if isSessionsExpanded {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(stats.sessions) { session in
                        sessionRow(session)
                            .padding(.vertical, 5)
                        Divider()
                    }
                }
                .padding(.top, 12)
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
            VStack(alignment: .trailing, spacing: 3) {
                Text("专注 \(DurationText.readable(session.focusedSeconds))")
                Text(session.restedSeconds.map {
                    $0 == 0 ? "休息 0 分钟" : "休息 \(DurationText.readable($0))"
                } ?? "休息未记录")
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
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
    let workSeconds: TimeInterval
    let focusSeconds: TimeInterval
    let restSeconds: TimeInterval

    private func duration(_ seconds: TimeInterval) -> String {
        seconds == 0 ? "0 分钟" : DurationText.readable(seconds)
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("工作周期时间")
                    .font(.headline)
                    .foregroundStyle(.white.opacity(0.8))
                Text(duration(workSeconds))
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                HStack(spacing: 20) {
                    Text("专注 \(duration(focusSeconds))")
                    Text("休息 \(duration(restSeconds))")
                }
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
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
