import FocusLedgerCore
import SwiftUI

struct ManualSessionSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedAreaID: UUID?
    @State private var selectedProjectID: UUID?
    @State private var sessionDate: Date
    @State private var startTime: Date
    @State private var endTime: Date

    init(initialDate: Date? = nil, defaultAreaID: UUID? = nil, defaultProjectID: UUID? = nil) {
        let now = Date()
        let calendar = Calendar.current
        let targetDate = initialDate ?? now

        _sessionDate = State(initialValue: targetDate)
        _selectedAreaID = State(initialValue: defaultAreaID)
        _selectedProjectID = State(initialValue: defaultProjectID)

        if calendar.isDateInToday(targetDate) {
            let roundedNow = calendar.date(bySetting: .second, value: 0, of: now) ?? now
            let defaultStart = roundedNow.addingTimeInterval(-45 * 60)
            _sessionDate = State(initialValue: defaultStart)
            _startTime = State(initialValue: defaultStart)
            _endTime = State(initialValue: roundedNow)
        } else {
            var startComps = calendar.dateComponents([.year, .month, .day], from: targetDate)
            let nowComps = calendar.dateComponents([.hour, .minute], from: now)
            startComps.hour = nowComps.hour ?? 14
            startComps.minute = nowComps.minute ?? 0
            startComps.second = 0
            let start = calendar.date(from: startComps) ?? targetDate
            let end = start.addingTimeInterval(45 * 60)
            _startTime = State(initialValue: start)
            _endTime = State(initialValue: end)
        }
    }

    private var selectedArea: FocusArea? {
        model.areas.first { $0.id == selectedAreaID }
    }

    private var selectedProject: FocusProject? {
        selectedArea?.projects.first { $0.id == selectedProjectID }
    }

    private func combine(date: Date, time: Date) -> Date {
        let calendar = Calendar.current
        let dateComps = calendar.dateComponents([.year, .month, .day], from: date)
        let timeComps = calendar.dateComponents([.hour, .minute, .second], from: time)
        var resultComps = DateComponents()
        resultComps.year = dateComps.year
        resultComps.month = dateComps.month
        resultComps.day = dateComps.day
        resultComps.hour = timeComps.hour
        resultComps.minute = timeComps.minute
        resultComps.second = 0
        return calendar.date(from: resultComps) ?? date
    }

    private var isOvernight: Bool {
        let calendar = Calendar.current
        let startComps = calendar.dateComponents([.hour, .minute], from: startTime)
        let endComps = calendar.dateComponents([.hour, .minute], from: endTime)
        let startMins = (startComps.hour ?? 0) * 60 + (startComps.minute ?? 0)
        let endMins = (endComps.hour ?? 0) * 60 + (endComps.minute ?? 0)
        return endMins < startMins
    }

    private var startedAt: Date {
        combine(date: sessionDate, time: startTime)
    }

    private var endedAt: Date {
        let baseEnd = combine(date: sessionDate, time: endTime)
        if isOvernight {
            return Calendar.current.date(byAdding: .day, value: 1, to: baseEnd) ?? baseEnd
        }
        return baseEnd
    }

    private var durationSeconds: TimeInterval {
        endedAt.timeIntervalSince(startedAt)
    }

    private var isValid: Bool {
        guard let area = selectedArea else { return false }
        let activeProjects = area.projects.filter { !$0.isArchived }
        if !activeProjects.isEmpty && selectedProject == nil {
            return false
        }
        return durationSeconds >= 60
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            // Header
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(Color.brand.opacity(0.12))
                        .frame(width: 40, height: 40)
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.brand)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("补录专注记录")
                        .font(.title3.bold())
                    Text("手动添加已完成的专注时段，记录将自动计入账本与统计")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()
            }

            Divider()

            // Area Selection
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "tag.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("专注领域")
                        .font(.subheadline.weight(.semibold))
                }

                if model.areas.isEmpty {
                    Text("暂无领域，请先在「领域」页面中添加。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    FlowLayout(spacing: 8) {
                        ForEach(model.areas) { area in
                            let isSelected = selectedAreaID == area.id
                            Button {
                                withAnimation(.snappy(duration: 0.18)) {
                                    selectedAreaID = area.id
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color(hex: area.colorHex))
                                        .frame(width: 8, height: 8)
                                    Text(area.name)
                                        .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected
                                        ? Color(hex: area.colorHex).opacity(0.18)
                                        : Color.primary.opacity(0.04),
                                    in: RoundedRectangle(cornerRadius: 8)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(
                                            isSelected ? Color(hex: area.colorHex).opacity(0.6) : Color.clear,
                                            lineWidth: 1
                                        )
                                    )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            // Sub-project Selection
            if let area = selectedArea {
                let activeProjects = area.projects.filter { !$0.isArchived }
                if !activeProjects.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "target")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("阶段性子项目")
                                .font(.subheadline.weight(.semibold))
                        }

                        FlowLayout(spacing: 8) {
                            ForEach(activeProjects) { project in
                                let isSelected = selectedProjectID == project.id
                                Button {
                                    withAnimation(.snappy(duration: 0.18)) {
                                        selectedProjectID = project.id
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Circle()
                                            .fill(Color(hex: project.colorHex))
                                            .frame(width: 8, height: 8)
                                        Text(project.name)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSelected
                                            ? Color(hex: project.colorHex).opacity(0.18)
                                            : Color.primary.opacity(0.04),
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8)
                                            .strokeBorder(
                                                isSelected ? Color(hex: project.colorHex).opacity(0.6) : Color.clear,
                                                lineWidth: 1
                                            )
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }

            // Time & Date Section
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "clock.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("起止时间")
                        .font(.subheadline.weight(.semibold))
                }

                VStack(spacing: 12) {
                    // Date
                    HStack {
                        Text("专注日期")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        DatePicker("", selection: $sessionDate, displayedComponents: [.date])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    }

                    Divider()

                    // Start Time
                    HStack {
                        Text("开始时间")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Spacer()
                        DatePicker("", selection: $startTime, displayedComponents: [.hourAndMinute])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    }

                    Divider()

                    // End Time
                    HStack {
                        HStack(spacing: 6) {
                            Text("结束时间")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            if isOvernight {
                                Text("次日")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.purple)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.purple.opacity(0.12), in: Capsule())
                            }
                        }
                        Spacer()
                        DatePicker("", selection: $endTime, displayedComponents: [.hourAndMinute])
                            .labelsHidden()
                            .datePickerStyle(.compact)
                    }
                }
                .padding(14)
                .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                .overlay(
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
                )

                // Presets
                HStack(spacing: 6) {
                    Text("推导时长:")
                        .font(.caption)
                        .foregroundStyle(.tertiary)

                    ForEach([25, 30, 45, 60, 90], id: \.self) { mins in
                        Button("\(mins)分") {
                            applyDurationPreset(mins)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Spacer()

                    Button("对齐到现在") {
                        alignToNow()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(Color.brand)
                }
            }

            // Summary Card
            HStack(spacing: 10) {
                if durationSeconds < 60 {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                    Text("起止时间相同，时长需至少 1 分钟")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(.green)
                    Text("合计专注：\(DurationText.readable(durationSeconds))")
                        .font(.callout.weight(.medium))

                    if isOvernight {
                        Text("(跨天专注)")
                            .font(.caption)
                            .foregroundStyle(.purple)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                durationSeconds >= 60 ? Color.green.opacity(0.08) : Color.orange.opacity(0.08),
                in: RoundedRectangle(cornerRadius: 10)
            )

            Spacer(minLength: 0)

            // Actions
            HStack {
                Button("取消") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("保存记录") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(!isValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 490, height: 550)
        .onAppear {
            if selectedAreaID == nil {
                selectedAreaID = model.selectedAreaID ?? model.areas.first?.id
            }
            if selectedProjectID == nil {
                selectedProjectID = selectedArea?.projects.first(where: { !$0.isArchived })?.id
            }
        }
        .onChange(of: selectedAreaID) { _, newAreaID in
            if let area = model.areas.first(where: { $0.id == newAreaID }) {
                selectedProjectID = area.projects.first(where: { !$0.isArchived })?.id
            }
        }
    }

    private func applyDurationPreset(_ minutes: Int) {
        let calendar = Calendar.current
        if let newEnd = calendar.date(byAdding: .minute, value: minutes, to: startTime) {
            withAnimation(.snappy(duration: 0.15)) {
                endTime = newEnd
            }
        }
    }

    private func alignToNow() {
        let now = Date()
        let duration = max(60, durationSeconds)
        withAnimation(.snappy(duration: 0.15)) {
            sessionDate = now.addingTimeInterval(-duration)
            endTime = now
            startTime = now.addingTimeInterval(-duration)
        }
    }

    private func save() {
        guard let area = selectedArea, isValid else { return }
        withAnimation(.snappy(duration: 0.2)) {
            model.addManualSession(
                area: area,
                project: selectedProject,
                startedAt: startedAt,
                endedAt: endedAt
            )
            model.selectedPage = .statistics
            dismiss()
        }
    }
}
