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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("每日统计").font(.largeTitle.bold())
                        Text("查看一天内的总专注时间和各领域分布。")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    DatePicker(
                        "日期",
                        selection: $model.statisticsDate,
                        displayedComponents: .date
                    )
                    .labelsHidden()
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
                                    Text(session.startedAt.formatted(date: .omitted, time: .shortened))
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
    }
}

private struct TotalCard: View {
    let seconds: TimeInterval

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("总专注时间")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text(DurationText.readable(seconds))
                    .font(.system(size: 36, weight: .bold, design: .rounded))
            }
            Spacer()
            Image(systemName: "clock.fill")
                .font(.system(size: 34))
                .foregroundStyle(.tint)
        }
        .padding(24)
        .background(.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }
}
