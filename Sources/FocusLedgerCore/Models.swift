import Foundation

public struct FocusArea: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var colorHex: String
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        colorHex: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.colorHex = colorHex
        self.createdAt = createdAt
    }
}

public struct FocusSession: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var areaID: UUID
    public var areaName: String
    public var areaColorHex: String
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

    public init(
        id: UUID = UUID(),
        areaID: UUID,
        areaName: String,
        areaColorHex: String,
        startedAt: Date,
        endedAt: Date,
        focusedSeconds: TimeInterval,
        plannedSeconds: TimeInterval,
        completed: Bool,
        restedSeconds: TimeInterval? = nil,
        focusSegments: [TimedSegment]? = nil,
        restSegments: [TimedSegment]? = nil
    ) {
        self.id = id
        self.areaID = areaID
        self.areaName = areaName
        self.areaColorHex = areaColorHex
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.focusedSeconds = focusedSeconds
        self.plannedSeconds = plannedSeconds
        self.completed = completed
        self.restedSeconds = restedSeconds
        self.focusSegments = focusSegments
        self.restSegments = restSegments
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
    public var sessionStartedAt: Date
    public var segmentStartedAt: Date
    public var targetEndAt: Date
    public var accumulatedFocusSeconds: TimeInterval
    public var pausedRemainingSeconds: TimeInterval
    public var plannedFocusSeconds: TimeInterval
    public var restSeconds: TimeInterval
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
        sessionStartedAt: Date,
        segmentStartedAt: Date,
        targetEndAt: Date,
        accumulatedFocusSeconds: TimeInterval = 0,
        pausedRemainingSeconds: TimeInterval = 0,
        plannedFocusSeconds: TimeInterval,
        restSeconds: TimeInterval,
        focusSessionID: UUID? = nil,
        focusSegments: [TimedSegment]? = nil,
        restSegments: [TimedSegment]? = nil
    ) {
        self.phase = phase
        self.areaID = areaID
        self.areaName = areaName
        self.areaColorHex = areaColorHex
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
    }
}

/// The moment a statistics day rolls over, expressed as an hour of the day.
///
/// With the default of 05:00, a session that runs past midnight still belongs to
/// the day it was started; a session started at 01:30 lands on the previous day.
public enum DayBoundary {
    public static let defaultStartHour = 5

    public static func clamp(_ hour: Int) -> Int {
        min(23, max(0, hour))
    }
}

public struct AppData: Codable, Equatable, Sendable {
    public var areas: [FocusArea]
    public var sessions: [FocusSession]
    public var selectedAreaID: UUID?
    public var focusMinutes: Int
    public var restMinutes: Int
    public var dayStartHour: Int
    public var activeRun: ActiveRun?

    public init(
        areas: [FocusArea] = [],
        sessions: [FocusSession] = [],
        selectedAreaID: UUID? = nil,
        focusMinutes: Int = 50,
        restMinutes: Int = 10,
        dayStartHour: Int = DayBoundary.defaultStartHour,
        activeRun: ActiveRun? = nil
    ) {
        self.areas = areas
        self.sessions = sessions
        self.selectedAreaID = selectedAreaID
        self.focusMinutes = focusMinutes
        self.restMinutes = restMinutes
        self.dayStartHour = dayStartHour
        self.activeRun = activeRun
    }

    private enum CodingKeys: String, CodingKey {
        case areas
        case sessions
        case selectedAreaID
        case focusMinutes
        case restMinutes
        case dayStartHour
        case activeRun
    }

    /// Decoded field by field so that files written before a field existed still
    /// load, instead of failing and taking the whole history with them.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        areas = try container.decodeIfPresent([FocusArea].self, forKey: .areas) ?? []
        sessions = try container.decodeIfPresent([FocusSession].self, forKey: .sessions) ?? []
        selectedAreaID = try container.decodeIfPresent(UUID.self, forKey: .selectedAreaID)
        focusMinutes = try container.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? 50
        restMinutes = try container.decodeIfPresent(Int.self, forKey: .restMinutes) ?? 10
        dayStartHour = DayBoundary.clamp(
            try container.decodeIfPresent(Int.self, forKey: .dayStartHour)
                ?? DayBoundary.defaultStartHour
        )
        activeRun = try container.decodeIfPresent(ActiveRun.self, forKey: .activeRun)
    }
}
