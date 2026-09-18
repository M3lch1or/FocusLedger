import Charts
import FocusLedgerCore
import SwiftUI

struct StatisticsView: View {
    @EnvironmentObject private var model: AppModel

    private var summaries: [AreaSummary] {
        model.dailySummaries(on: model.statisticsDate)
    }

    private var sessions: [FocusSession] {
        model.dailySessions(on: model.statisticsDate)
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

                TotalCard(seconds: model.dailyTotal(on: model.statisticsDate))

                if summaries.isEmpty {
                    ContentUnavailableView(
                        "这一天还没有专注记录",
                        systemImage: "chart.bar.xaxis",
                        description: Text("完成或提前结束一轮专注后，记录会显示在这里。")
                    )
                    .frame(minHeight: 260)
                } else {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("领域分布").font(.title2.bold())
                        Chart(summaries) { summary in
                            BarMark(
                                x: .value("时长", summary.focusedSeconds / 60),
                                y: .value("领域", summary.areaName)
                            )
                            .foregroundStyle(Color(hex: summary.colorHex))
                            .cornerRadius(6)
                            .annotation(position: .trailing) {
                                Text(DurationText.readable(summary.focusedSeconds))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .chartXAxisLabel("分钟")
                        .frame(height: max(180, CGFloat(summaries.count) * 48))
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                        .hoverLift()
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("专注记录").font(.title2.bold())
                        ForEach(sessions) { session in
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
                            .padding(.vertical, 5)
                            Divider()
                        }
                    }
                    .padding(20)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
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
