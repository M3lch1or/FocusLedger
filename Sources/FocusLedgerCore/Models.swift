import Foundation

// MARK: - Palette Constants
public enum AreaPalette {
    public static let colors: [String] = [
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

    public static func defaultProjectColor(index: Int, areaColorHex: String) -> String {
        let available = colors.filter { $0.caseInsensitiveCompare(areaColorHex) != .orderedSame }
        guard !available.isEmpty else { return areaColorHex }
        return available[abs(index) % available.count]
    }

    public static func colorName(for hex: String) -> String {
        switch hex.uppercased() {
        case "#FF453A": return "烈焰红"
        case "#FF9F0A": return "暖阳橙"
        case "#FFB340": return "琥珀黄"
        case "#FFD60A": return "明亮黄"
        case "#30D158": return "活力绿"
        case "#00C7BE": return "薄荷绿"
        case "#30B0C7": return "碧海蓝"
        case "#64D2FF": return "天空蓝"
        case "#0A84FF": return "经典蓝"
        case "#0C67EA": return "品牌蓝"
        case "#5E5CE6": return "极光紫"
        case "#BF5AF2": return "梦幻紫"
        case "#FF375F": return "活力粉"
        case "#FF6482": return "珊瑚粉"
        case "#A2845E": return "摩卡棕"
        case "#8E8E93": return "沉着灰"
        default: return "自定义色"
        }
    }
}

// MARK: - Chart Granularity
public enum ChartGranularity: String, CaseIterable, Identifiable, Codable, Sendable {
    case overview = "overview" // 大类总览
    case detailed = "detailed" // 子项细分

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .overview: return "大类总览"
        case .detailed: return "子项细分"
        }
    }

    public var shortTitle: String {
        switch self {
        case .overview: return "总览"
        case .detailed: return "细分"
        }
    }
}

public struct FocusProject: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var colorHex: String
    public var isArchived: Bool
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        colorHex: String = "#0A84FF",
        isArchived: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, colorHex, isArchived, createdAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        colorHex = try container.decodeIfPresent(String.self, forKey: .colorHex) ?? "#0A84FF"
        isArchived = try container.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

public struct FocusArea: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var colorHex: String
    public var createdAt: Date
    public var projects: [FocusProject]

    public init(
        id: UUID = UUID(),
        name: String,
        colorHex: String,
        createdAt: Date = Date(),
        projects: [FocusProject] = []
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.createdAt = createdAt
        self.projects = projects
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, colorHex, createdAt, projects
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        colorHex = try container.decode(String.self, forKey: .colorHex)
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        projects = try container.decodeIfPresent([FocusProject].self, forKey: .projects) ?? []
    }
}

public struct FocusSession: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var areaID: UUID
    public var areaName: String
    public var areaColorHex: String
    public var projectID: UUID?
    public var projectName: String?
    public var projectColorHex: String?
    public var startedAt: Date
    public var endedAt: Date
    public var focusedSeconds: TimeInterval
    public var plannedSeconds: TimeInterval
    public var completed: Bool
    /// Nil means this record predates rest tracking; zero means no rest was taken.
    public var restedSeconds: TimeInterval?
    /// Nil means an older record without exact pause/resume intervals.
    public var focusSegments: [TimedSegment]?
    public var restSegments: [TimedSegment]?
    /// Additional focus after completing the original goal; nil for legacy records.
    public var extraFocusedSeconds: TimeInterval?

    public init(
        id: UUID = UUID(),
        areaID: UUID,
        areaName: String,
        areaColorHex: String,
        projectID: UUID? = nil,
        projectName: String? = nil,
        projectColorHex: String? = nil,
        startedAt: Date,
        endedAt: Date,
        focusedSeconds: TimeInterval,
        plannedSeconds: TimeInterval,
        completed: Bool,
        restedSeconds: TimeInterval? = nil,
        focusSegments: [TimedSegment]? = nil,
        restSegments: [TimedSegment]? = nil,
        extraFocusedSeconds: TimeInterval? = nil
    ) {
        self.id = id
        self.areaID = areaID
        self.areaName = areaName
        self.areaColorHex = areaColorHex
        self.projectID = projectID
        self.projectName = projectName
        self.projectColorHex = projectColorHex
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.focusedSeconds = focusedSeconds
        self.plannedSeconds = plannedSeconds
        self.completed = completed
        self.restedSeconds = restedSeconds
        self.focusSegments = focusSegments
        self.restSegments = restSegments
        self.extraFocusedSeconds = extraFocusedSeconds
    }
}

public struct TimedSegment: Codable, Equatable, Sendable {
    public var startedAt: Date
    public var endedAt: Date

    public init(startedAt: Date, endedAt: Date) {
        self.startedAt = startedAt
        self.endedAt = endedAt
    }
}

public enum TimerPhase: String, Codable, Sendable {
    case idle
    case focusing
    case focusPaused
    case awaitingFocusDecision
    case resting
    case restPaused
    case awaitingRestDecision
}

public struct ActiveRun: Codable, Equatable, Sendable {
    public var phase: TimerPhase
    public var areaID: UUID
    public var areaName: String
    public var areaColorHex: String
    public var projectID: UUID?
    public var projectName: String?
    public var projectColorHex: String?
    public var sessionStartedAt: Date
    public var segmentStartedAt: Date
    public var targetEndAt: Date
    public var accumulatedFocusSeconds: TimeInterval
    public var pausedRemainingSeconds: TimeInterval
    public var plannedFocusSeconds: TimeInterval
    public var restSeconds: TimeInterval
    /// Banked focus when the original goal was completed, before any extensions.
    public var completedFocusGoalSeconds: TimeInterval?
    /// Duration of the current extension, used by its countdown ring.
    public var extensionFocusSeconds: TimeInterval?
    /// Rest already completed before the current rest countdown; nil for legacy runs.
    public var accumulatedRestSeconds: TimeInterval?

    public var hasCompletedFocusGoal: Bool {
        completedFocusGoalSeconds != nil || (plannedFocusSeconds > 0 && accumulatedFocusSeconds >= plannedFocusSeconds)
    }

    public var extraFocusedSeconds: TimeInterval {
        guard hasCompletedFocusGoal else { return 0 }
        return max(0, accumulatedFocusSeconds - (completedFocusGoalSeconds ?? plannedFocusSeconds))
    }
    /// The focus record to update when this run's rest ends.
    public var focusSessionID: UUID?
    /// Optional for backward compatibility with runs created before exact interval tracking.
    public var focusSegments: [TimedSegment]?
    public var restSegments: [TimedSegment]?

    public init(
        phase: TimerPhase,
        areaID: UUID,
        areaName: String,
        areaColorHex: String,
        projectID: UUID? = nil,
        projectName: String? = nil,
        projectColorHex: String? = nil,
        sessionStartedAt: Date,
        segmentStartedAt: Date,
        targetEndAt: Date,
        accumulatedFocusSeconds: TimeInterval = 0,
        pausedRemainingSeconds: TimeInterval = 0,
        plannedFocusSeconds: TimeInterval,
        restSeconds: TimeInterval,
        focusSessionID: UUID? = nil,
        focusSegments: [TimedSegment]? = nil,
        restSegments: [TimedSegment]? = nil,
        completedFocusGoalSeconds: TimeInterval? = nil,
        extensionFocusSeconds: TimeInterval? = nil,
        accumulatedRestSeconds: TimeInterval? = nil
    ) {
        self.phase = phase
        self.areaID = areaID
        self.areaName = areaName
        self.areaColorHex = areaColorHex
        self.projectID = projectID
        self.projectName = projectName
        self.projectColorHex = projectColorHex
        self.sessionStartedAt = sessionStartedAt
        self.segmentStartedAt = segmentStartedAt
        self.targetEndAt = targetEndAt
        self.accumulatedFocusSeconds = accumulatedFocusSeconds
        self.pausedRemainingSeconds = pausedRemainingSeconds
        self.plannedFocusSeconds = plannedFocusSeconds
        self.restSeconds = restSeconds
        self.focusSessionID = focusSessionID
        self.focusSegments = focusSegments
        self.restSegments = restSegments
        self.completedFocusGoalSeconds = completedFocusGoalSeconds
        self.extensionFocusSeconds = extensionFocusSeconds
        self.accumulatedRestSeconds = accumulatedRestSeconds
    }
}

/// The moment a statistics day rolls over, expressed as an hour of the day.
///
/// With the default of 04:00, a session that runs past midnight still belongs to
/// the day it was started; a session started at 01:30 lands on the previous day.
public enum DayBoundary {
    public static let defaultStartHour = 4
    public static func clamp(_ hour: Int) -> Int {
        min(23, max(0, hour))
    }
}

public struct AppData: Codable, Equatable, Sendable {
    public var areas: [FocusArea]
    public var sessions: [FocusSession]
    public var selectedAreaID: UUID?
    public var selectedProjectID: UUID?
    public var focusMinutes: Int
    public var restMinutes: Int
    public var dayStartHour: Int
    public var activeRun: ActiveRun?
    public var focusMinutePresets: [Int]
    public var restMinutePresets: [Int]
    public var colorGroups: [ColorGroupCard]
    public var extraFocusMinutePresets: [Int]

    public init(
        areas: [FocusArea] = [],
        sessions: [FocusSession] = [],
        selectedAreaID: UUID? = nil,
        selectedProjectID: UUID? = nil,
        focusMinutes: Int = 50,
        restMinutes: Int = 10,
        dayStartHour: Int = DayBoundary.defaultStartHour,
        activeRun: ActiveRun? = nil,
        focusMinutePresets: [Int] = [25, 45, 50, 60, 90],
        restMinutePresets: [Int] = [5, 10, 15, 20],
        colorGroups: [ColorGroupCard] = ColorGroupCard.defaults,
        extraFocusMinutePresets: [Int] = [5]
    ) {
        self.areas = areas
        self.sessions = sessions
        self.selectedAreaID = selectedAreaID
        self.selectedProjectID = selectedProjectID
        self.focusMinutes = focusMinutes
        self.restMinutes = restMinutes
        self.dayStartHour = dayStartHour
        self.activeRun = activeRun
        self.focusMinutePresets = focusMinutePresets
        self.restMinutePresets = restMinutePresets
        self.colorGroups = colorGroups
        self.extraFocusMinutePresets = extraFocusMinutePresets
    }

    private enum CodingKeys: String, CodingKey {
        case areas
        case sessions
        case selectedAreaID
        case selectedProjectID
        case focusMinutes
        case restMinutes
        case dayStartHour
        case activeRun
        case focusMinutePresets
        case restMinutePresets
        case colorGroups
        case extraFocusMinutePresets
    }

    /// Decoded field by field so that files written before a field existed still
    /// load, instead of failing and taking the whole history with them.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        areas = try container.decodeIfPresent([FocusArea].self, forKey: .areas) ?? []
        sessions = try container.decodeIfPresent([FocusSession].self, forKey: .sessions) ?? []
        selectedAreaID = try container.decodeIfPresent(UUID.self, forKey: .selectedAreaID)
        selectedProjectID = try container.decodeIfPresent(UUID.self, forKey: .selectedProjectID)
        focusMinutes = try container.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? 50
        restMinutes = try container.decodeIfPresent(Int.self, forKey: .restMinutes) ?? 10
        dayStartHour = DayBoundary.clamp(
            try container.decodeIfPresent(Int.self, forKey: .dayStartHour)
                ?? DayBoundary.defaultStartHour
        )
        activeRun = try container.decodeIfPresent(ActiveRun.self, forKey: .activeRun)
        focusMinutePresets = try container.decodeIfPresent([Int].self, forKey: .focusMinutePresets) ?? [25, 45, 50, 60, 90]
        restMinutePresets = try container.decodeIfPresent([Int].self, forKey: .restMinutePresets) ?? [5, 10, 15, 20]
        colorGroups = try container.decodeIfPresent([ColorGroupCard].self, forKey: .colorGroups) ?? ColorGroupCard.defaults
        extraFocusMinutePresets = Array(Set(
            (try container.decodeIfPresent([Int].self, forKey: .extraFocusMinutePresets) ?? [5])
                .filter { (1...240).contains($0) }
        )).sorted()
    }
}
